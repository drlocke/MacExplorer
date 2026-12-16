import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// DEV-033 … DEV-036, DEV-039: disk images with a scripted runner (argument capture).
@Suite(.timeLimit(.minutes(3)))
struct DiskImageServiceTests {
    static func plist(_ object: Any) -> Data {
        (try? PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)) ?? Data()
    }

    static func infoPlist(_ images: [(path: String, entities: [[String: Any]])]) -> String {
        let value: [String: Any] = ["images": images.map { ["image-path": $0.path, "system-entities": $0.entities, "writeable": true] }]
        return String(decoding: plist(value), as: UTF8.self)
    }

    static let attachOutput = String(decoding: plist(["system-entities": [
        ["dev-entry": "/dev/disk16", "content-hint": "GUID_partition_scheme"],
        ["dev-entry": "/dev/disk16s1", "content-hint": "Apple_HFS", "mount-point": "/Volumes/Installer", "volume-name": "Installer"],
    ]]), as: UTF8.self)

    /// A runner for an unencrypted image without license agreement that attaches successfully.
    static func runner(encrypted: Bool = false, license: Bool = false, attached: String? = nil) -> DeviceScriptedRunner {
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["info"], output: attached ?? infoPlist([]))
        runner.on("hdiutil", ["isencrypted"], output: String(decoding: plist(["encrypted": encrypted]), as: UTF8.self))
        runner.on("hdiutil", ["imageinfo"], output: String(decoding: plist(["Properties": ["Software License Agreement": license]]), as: UTF8.self))
        runner.on("hdiutil", ["attach"], output: attachOutput)
        runner.on("diskutil", ["image", "attach"], output: attachOutput)
        return runner
    }

    static let image = URL(fileURLWithPath: "/tmp/Installer.dmg")

    // MARK: Formats

    @Test func formatsByExtension() {
        let table: [(String, DiskImageFormat?)] = [
            ("a.dmg", .dmg), ("a.DMG", .dmg), ("a.sparseimage", .sparseImage), ("a.sparsebundle", .sparseBundle), ("a.cdr", .cdr),
            ("a.iso", .iso), ("a.toast", .iso), ("a.img", .img), ("a.vhd", .vhd), ("a.vhdx", .vhdx), ("a.zip", nil),
        ]
        for (name, format) in table { #expect(DiskImageFormat(url: URL(fileURLWithPath: "/x/" + name)) == format, "\(name)") }
        #expect(DiskImageFormat.img.isRaw && DiskImageFormat.vhd.isRaw && !DiskImageFormat.dmg.isRaw)
        #expect(DiskImageFormat.iso.mountsReadOnly && !DiskImageFormat.dmg.mountsReadOnly)
    }

    static func vhdFooter(type: UInt32, length: Int = 512) -> Data {
        var bytes = [UInt8](repeating: 0, count: length)
        bytes.replaceSubrange(0..<8, with: Array("conectix".utf8))
        bytes[60] = UInt8(type >> 24)
        bytes[61] = UInt8((type >> 16) & 0xFF)
        bytes[62] = UInt8((type >> 8) & 0xFF)
        bytes[63] = UInt8(type & 0xFF)
        return Data(bytes)
    }

    @Test func vhdFooterKinds() {
        #expect(VHDKind(footer: Self.vhdFooter(type: 2)) == .fixed)
        #expect(VHDKind(footer: Self.vhdFooter(type: 3)) == .dynamic)
        #expect(VHDKind(footer: Self.vhdFooter(type: 4)) == .differencing)
        #expect(VHDKind(footer: Self.vhdFooter(type: 9)) == nil)
        #expect(VHDKind(footer: Self.vhdFooter(type: 2, length: 511)) == .fixed, "old 511-byte footers")
        #expect(VHDKind(footer: Data(repeating: 0, count: 512)) == nil)
        #expect(VHDKind(footer: Data("conectix".utf8)) == nil)
    }

    @Test func vhdSupportFromTheFileFooter() async throws {
        let directory = try TemporaryDirectory()
        let fixed = try directory.createFile("fixed.vhd", data: Data(repeating: 0xAB, count: 4_096) + Self.vhdFooter(type: 2))
        let dynamic = try directory.createFile("dynamic.vhd", data: Data(repeating: 0, count: 1_024) + Self.vhdFooter(type: 3))
        let tiny = try directory.createFile("tiny.vhd", data: Data(repeating: 0, count: 100))
        let vhdx = try directory.createFile("disk.vhdx", data: Data(repeating: 0, count: 1_024))
        let dmg = try directory.createFile("a.dmg", data: Data())
        let service = DiskImageService(runner: DeviceScriptedRunner(), usesDiskutilImage: false)
        #expect(await service.support(of: fixed) == .supported)
        #expect(await service.support(of: dynamic) == .unsupportedVirtualDisk)
        #expect(await service.support(of: tiny) == .unsupportedVirtualDisk)
        #expect(await service.support(of: vhdx) == .unsupportedVirtualDisk)
        #expect(await service.support(of: dmg) == .supported)
        #expect(LocalizationOverride.withLanguage("en") { DiskImageSupport.unsupportedTooltip } == "macOS cannot mount VHD images")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageSupport.unsupportedTooltip } == "macOS kann keine VHD-Images aktivieren")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageSupport.unsupportedMessage } == "This disk image format isn’t supported on macOS.")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageSupport.unsupportedMessage } == "Dieses Image-Format wird von macOS nicht unterstützt.")
        await #expect(throws: ExplorerError.self) { _ = try await service.attach(vhdx) }
    }

    // MARK: Attach commands

    @Test func hdiutilAttachArguments() {
        let service = DiskImageService(runner: DeviceScriptedRunner(), usesDiskutilImage: false)
        let plain = service.attachRequest(url: Self.image, format: .dmg, readOnly: false, verify: true, password: nil, answersLicense: false,
                                          mountPoint: nil)
        #expect(plain.executable.path == "/usr/bin/hdiutil")
        #expect(plain.arguments == ["attach", "-plist", "/tmp/Installer.dmg"])
        #expect(plain.standardInput == nil)
        #expect(!plain.arguments.contains("-nobrowse"), "images stay visible in This Mac")
        let iso = service.attachRequest(url: URL(fileURLWithPath: "/tmp/a.iso"), format: .iso, readOnly: true, verify: false, password: nil,
                                        answersLicense: false, mountPoint: nil)
        #expect(iso.arguments == ["attach", "-plist", "-readonly", "-noverify", "/tmp/a.iso"])
        let raw = service.attachRequest(url: URL(fileURLWithPath: "/tmp/a.img"), format: .img, readOnly: false, verify: true, password: nil,
                                        answersLicense: false, mountPoint: nil)
        #expect(raw.arguments == ["attach", "-plist", "-imagekey", "diskimage-class=CRawDiskImage", "/tmp/a.img"])
        let encrypted = service.attachRequest(url: Self.image, format: .dmg, readOnly: false, verify: true, password: DiskPassword("s3cret"),
                                              answersLicense: false, mountPoint: URL(fileURLWithPath: "/tmp/mnt"))
        #expect(encrypted.arguments == ["attach", "-plist", "-stdinpass", "-nobrowse", "-mountpoint", "/tmp/mnt", "/tmp/Installer.dmg"])
        #expect(encrypted.standardInput == Data("s3cret".utf8))
        #expect(!encrypted.arguments.joined().contains("s3cret"))
        #expect(!encrypted.description.contains("s3cret"))
        let license = service.attachRequest(url: Self.image, format: .dmg, readOnly: false, verify: true, password: DiskPassword("pw"),
                                            answersLicense: true, mountPoint: nil)
        #expect(license.standardInput == Data("pw".utf8) + Data([0]) + Data("Y\n".utf8), "the passphrase ends with NUL, never a newline")
    }

    @Test func diskutilImageAttachOnNewerSystems() {
        let service = DiskImageService(runner: DeviceScriptedRunner(), usesDiskutilImage: true)
        let plain = service.attachRequest(url: Self.image, format: .dmg, readOnly: true, verify: true, password: DiskPassword("pw"),
                                          answersLicense: false, mountPoint: URL(fileURLWithPath: "/tmp/mnt"))
        #expect(plain.executable.path == "/usr/sbin/diskutil")
        #expect(plain.arguments == ["image", "attach", "--plist", "--stdinpassphrase", "--readOnly", "--nobrowse", "--mountPoint", "/tmp/mnt",
                                    "/tmp/Installer.dmg"])
        #expect(plain.standardInput == Data("pw".utf8))
        let raw = service.attachRequest(url: URL(fileURLWithPath: "/tmp/a.img"), format: .img, readOnly: false, verify: true, password: nil,
                                        answersLicense: false, mountPoint: nil)
        #expect(raw.executable.path == "/usr/bin/hdiutil", "raw images need the image key")
        let license = service.attachRequest(url: Self.image, format: .dmg, readOnly: false, verify: true, password: nil, answersLicense: true,
                                            mountPoint: nil)
        #expect(license.executable.path == "/usr/bin/hdiutil", "license agreements are answered through hdiutil")
        #expect(license.standardInput == Data("Y\n".utf8))
    }

    // MARK: Attach flow

    @Test func anAttachedImageIsNotAttachedAgain() async throws {
        let attached = Self.infoPlist([(Self.image.path, [["dev-entry": "/dev/disk16"], ["dev-entry": "/dev/disk16s1", "mount-point": "/Volumes/Installer"]])])
        let runner = Self.runner(attached: attached)
        let result = try await DiskImageService(runner: runner, usesDiskutilImage: false).attach(Self.image)
        guard case .attached(let image, let again) = result else { Issue.record("\(result)"); return }
        #expect(again)
        #expect(image.mountPoints == [URL(fileURLWithPath: "/Volumes/Installer", isDirectory: true)])
        #expect(image.wholeDiskBSDName == "disk16")
        #expect(runner.requests.filter { $0.arguments.first == "attach" }.isEmpty)
    }

    /// An image that is attached without a mounted volume (`hdiutil imageinfo` holds it while it
    /// reads, another app attached it with `-nomount`, its volume was unmounted in Disk Utility)
    /// gets its volumes mounted on that attachment, so Open navigates into the volume.
    @Test(arguments: [false, true])
    func anAttachedImageWithoutAMountedVolumeIsMountedOnItsAttachment(usesDiskutilImage: Bool) async throws {
        let attached = Self.infoPlist([(Self.image.path, [["dev-entry": "/dev/disk16", "content-hint": "GUID_partition_scheme"],
                                                          ["dev-entry": "/dev/disk16s1", "content-hint": "Apple_HFS"]])])
        let runner = Self.runner(encrypted: true, license: true, attached: attached)
        let store = DeviceMemoryPasswordStore()
        let service = DiskImageService(runner: runner, passwords: store, usesDiskutilImage: usesDiskutilImage)
        let result = try await service.attach(Self.image, options: DiskImageAttachOptions(readOnly: true, verify: true))
        guard case .attached(let image, let again) = result else { Issue.record("\(result)"); return }
        #expect(again, "the image is not attached twice")
        #expect(image.imageURL == Self.image)
        #expect(image.mountPoints.map(\.path) == ["/Volumes/Installer"], "its volume can open")
        #expect(image.wholeDiskBSDName == "disk16")
        #expect(runner.requests(for: "diskutil").isEmpty, "diskutil image attach would attach a second copy")
        let attach = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(attach.executable.path == "/usr/bin/hdiutil")
        #expect(attach.arguments == ["attach", "-plist", "-noverify", "/tmp/Installer.dmg"],
                "no -readonly (a second, read-only attach) and no verification of an attached image")
        #expect(attach.standardInput == nil, "the attachment is unlocked: no password, no license answer")
        #expect(runner.requests.filter { ["isencrypted", "imageinfo"].contains($0.arguments.first ?? "") }.isEmpty)
        #expect(store.count == 0)
    }

    @Test func mountingTheVolumesOfAnAttachedTestImageKeepsItInvisible() async throws {
        let attached = Self.infoPlist([(Self.image.path, [["dev-entry": "/dev/disk16"]])])
        let runner = Self.runner(attached: attached)
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        _ = try await service.attach(Self.image, options: DiskImageAttachOptions(mountPoint: URL(fileURLWithPath: "/tmp/mnt")))
        let attach = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(attach.arguments == ["attach", "-plist", "-noverify", "-nobrowse", "-mountpoint", "/tmp/mnt", "/tmp/Installer.dmg"])
        let raw = service.mountRequest(url: URL(fileURLWithPath: "/tmp/disk.img"), format: .img, mountPoint: nil)
        #expect(raw.arguments == ["attach", "-plist", "-noverify", "-imagekey", "diskimage-class=CRawDiskImage", "/tmp/disk.img"])
    }

    @Test func anAttachedImageWhoseVolumeCannotBeMountedSaysWhy() async throws {
        let attached = Self.infoPlist([(Self.image.path, [["dev-entry": "/dev/disk16"]])])
        let runner = Self.runner(attached: attached)
        runner.on("hdiutil", ["attach"], output: "", error: "hdiutil: attach failed - no mountable file systems", status: 1)
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        let error = await #expect(throws: ExplorerError.self) { _ = try await service.attach(Self.image) }
        #expect(error?.kind == .processFailed(exitStatus: 1))
        #expect(error?.itemName == "Installer.dmg")
        #expect(error?.underlyingDescription == "hdiutil: attach failed - no mountable file systems", "“NAME” couldn't be mounted. names the reason")
    }

    @Test func attachingAnUnencryptedImage() async throws {
        let runner = Self.runner()
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        let result = try await service.attach(Self.image, options: DiskImageAttachOptions(verify: false))
        guard case .attached(let image, let again) = result else { Issue.record("\(result)"); return }
        #expect(!again)
        #expect(image.entities.map(\.bsdName) == ["disk16", "disk16s1"])
        #expect(image.mountPoints.map(\.path) == ["/Volumes/Installer"])
        #expect(image.entities.last?.volumeName == "Installer")
        #expect(!image.isEncrypted)
        let attach = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(attach.arguments == ["attach", "-plist", "-noverify", "/tmp/Installer.dmg"])
    }

    @Test func settingsDecideAboutVerification() {
        var settings = AppSettings()
        settings.files.diskImagesVerify = false
        #expect(!DiskImageAttachOptions(settings: settings).verify)
        settings.files.diskImagesVerify = true
        #expect(DiskImageAttachOptions(settings: settings).verify)
    }

    @Test func isoImagesMountReadOnly() async throws {
        let runner = Self.runner()
        _ = try await DiskImageService(runner: runner, usesDiskutilImage: false).attach(URL(fileURLWithPath: "/tmp/disc.iso"))
        #expect(runner.requests.last { $0.arguments.first == "attach" }?.arguments.contains("-readonly") == true)
    }

    @Test func encryptedImagesAskForThePassword() async throws {
        let runner = Self.runner(encrypted: true)
        let service = DiskImageService(runner: runner, passwords: DeviceMemoryPasswordStore(), usesDiskutilImage: false)
        #expect(try await service.attach(Self.image) == .needsPassword)
        #expect(runner.requests.filter { $0.arguments.first == "attach" }.isEmpty)
        let result = try await service.attach(Self.image, options: DiskImageAttachOptions(password: DiskPassword("pw")))
        guard case .attached(let image, _) = result else { Issue.record("\(result)"); return }
        #expect(image.isEncrypted)
        for request in runner.requests {
            #expect(!request.arguments.contains("pw"), "the password never appears in process arguments")
        }
        let attach = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(attach.arguments.contains("-stdinpass"))
        #expect(attach.standardInput == Data("pw".utf8))
        let imageinfo = try #require(runner.requests.last { $0.arguments.first == "imageinfo" })
        #expect(imageinfo.arguments.contains("-stdinpass"))
        #expect(imageinfo.standardInput == Data("pw".utf8))
    }

    @Test func rememberedPasswordsAreSavedAndUsed() async throws {
        let store = DeviceMemoryPasswordStore()
        let runner = Self.runner(encrypted: true)
        let service = DiskImageService(runner: runner, passwords: store, usesDiskutilImage: false)
        _ = try await service.attach(Self.image, options: DiskImageAttachOptions(password: DiskPassword("pw"), remembersPassword: true))
        let account = DevicePasswordKeys.diskImageAccount(for: Self.image)
        #expect(try store.password(service: DevicePasswordKeys.diskImageService, account: account) == DiskPassword("pw"))
        #expect(store.label(service: DevicePasswordKeys.diskImageService, account: account) == "Installer.dmg")
        let second = try await service.attach(Self.image)
        guard case .attached = second else { Issue.record("the saved password is used: \(second)"); return }
        #expect(runner.requests.last { $0.arguments.first == "attach" }?.standardInput == Data("pw".utf8))
    }

    @Test func aSavedPasswordThatNoLongerWorksIsForgotten() async throws {
        let store = DeviceMemoryPasswordStore()
        let account = DevicePasswordKeys.diskImageAccount(for: Self.image)
        try store.setPassword(DiskPassword("old"), service: DevicePasswordKeys.diskImageService, account: account, label: "x")
        let runner = Self.runner(encrypted: true)
        runner.on("hdiutil", ["attach"], output: "", error: "hdiutil: attach failed - Authentication error", status: 1)
        let service = DiskImageService(runner: runner, passwords: store, usesDiskutilImage: false)
        #expect(try await service.attach(Self.image) == .needsPassword)
        #expect(store.count == 0)
    }

    @Test func wrongPasswordsAreAccessDenied() async {
        let runner = Self.runner(encrypted: true)
        runner.on("hdiutil", ["attach"], output: "", error: "hdiutil: attach failed - Authentifizierungsfehler", status: 1)
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        do {
            _ = try await service.attach(Self.image, options: DiskImageAttachOptions(password: DiskPassword("bad")))
            Issue.record("a wrong password fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .accessDenied)
        } catch {
            Issue.record("\(error)")
        }
    }

    @Test func licenseAgreementsAreShownBeforeMounting() async throws {
        let runner = Self.runner(license: true)
        runner.on("hdiutil", ["attach", "-noverify", "-nobrowse", "-nomount"], output: "SOFTWARE LICENSE\nYou may use this.\n\nAgree Y/N? ")
        let service = DiskImageService(runner: runner, usesDiskutilImage: true)
        let result = try await service.attach(Self.image)
        #expect(result == .needsLicenseAgreement(text: "SOFTWARE LICENSE\nYou may use this."))
        let probe = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(probe.standardInput == Data("N\n".utf8), "the agreement is declined while reading it")
        _ = try await service.attach(Self.image, options: DiskImageAttachOptions(acceptsLicense: true))
        let accepted = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(accepted.executable.path == "/usr/bin/hdiutil")
        #expect(accepted.standardInput == Data("Y\n".utf8), "Y is written only after Agree")
    }

    @Test func licenseTextWithAPassword() async throws {
        let runner = Self.runner(encrypted: true, license: true)
        runner.on("hdiutil", ["attach", "-noverify", "-nobrowse", "-nomount"], output: "TERMS\nAgree Y/N?")
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        let result = try await service.attach(Self.image, options: DiskImageAttachOptions(password: DiskPassword("pw")))
        #expect(result == .needsLicenseAgreement(text: "TERMS"))
        let probe = try #require(runner.requests.last { $0.arguments.first == "attach" })
        #expect(probe.arguments.contains("-stdinpass"))
        #expect(probe.standardInput == Data("pw".utf8) + Data([0]) + Data("N\n".utf8))
    }

    @Test func licenseTextStripsThePrompt() {
        #expect(DiskImageService.licenseText(fromAttachOutput: "A\nB\n\nAgree Y/N? \n") == "A\nB")
        #expect(DiskImageService.licenseText(fromAttachOutput: "Lizenz\nZustimmen J/N?") == "Lizenz")
        #expect(DiskImageService.licenseText(fromAttachOutput: "") == "")
    }

    @Test func attachFailuresKeepTheReason() {
        let corrupt = DiskImageService.attachError(ProcessResult(exitStatus: 1, standardError: Data("hdiutil: attach failed - image not recognized".utf8)),
                                                   url: Self.image, encrypted: false)
        #expect(corrupt.kind == .corrupt)
        #expect(corrupt.underlyingDescription == "hdiutil: attach failed - image not recognized")
        #expect(corrupt.itemName == "Installer.dmg")
        let german = DiskImageService.attachError(ProcessResult(exitStatus: 1, standardError: Data("Image nicht erkannt".utf8)), url: Self.image,
                                                  encrypted: false)
        #expect(german.kind == .corrupt)
        let other = DiskImageService.attachError(ProcessResult(exitStatus: 2, standardError: Data("no space".utf8)), url: Self.image, encrypted: false)
        #expect(other.kind == .processFailed(exitStatus: 2))
        let passwordText = DiskImageService.attachError(ProcessResult(exitStatus: 1, standardError: Data("Incorrect passphrase".utf8)),
                                                        url: Self.image, encrypted: false)
        #expect(passwordText.kind != .accessDenied, "only encrypted images report wrong passwords")
    }

    // MARK: Detach, source, verify

    @Test func detachCommands() async throws {
        let runner = DeviceScriptedRunner()
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        try await service.detach(wholeDiskBSDName: "disk16")
        try await service.detach(wholeDiskBSDName: "disk16", force: true)
        #expect(runner.requests.map(\.arguments) == [["eject", "disk16"], ["detach", "-force", "/dev/disk16"]])
        #expect(runner.requests.map(\.executable.path) == ["/usr/sbin/diskutil", "/usr/bin/hdiutil"])
        runner.on("diskutil", ["eject"], output: "", error: "Unmount of disk16 failed: at least one volume could not be unmounted (Resource busy)", status: 1)
        do {
            try await service.detach(wholeDiskBSDName: "disk16")
            Issue.record("a busy image fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .fileInUse)
        }
    }

    @Test func sourceImageOfAVolume() async throws {
        let info = Self.infoPlist([
            ("/Users/alex/Downloads/Installer.dmg", [["dev-entry": "/dev/disk16"], ["dev-entry": "/dev/disk16s1", "mount-point": "/Volumes/Installer"]]),
            ("/Users/alex/Other.dmg", [["dev-entry": "/dev/disk20"], ["dev-entry": "/dev/disk21s1", "mount-point": "/Volumes/Other"]]),
        ])
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["info"], output: info)
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        #expect(await service.sourceImage(ofBSDName: "disk16s1")?.path == "/Users/alex/Downloads/Installer.dmg")
        #expect(await service.sourceImage(ofBSDName: "disk16")?.path == "/Users/alex/Downloads/Installer.dmg")
        #expect(await service.sourceImage(ofBSDName: "disk99") == nil)
        let volume = DeviceFixtures.record(.diskImage, name: "Other", bsd: "disk21s1")
        #expect(await service.sourceImage(of: volume)?.path == "/Users/alex/Other.dmg")
        let byDevice = DeviceFixtures.record(.diskImage, name: "Moved", mountPoint: "/Volumes/Elsewhere", bsd: "disk21s1")
        #expect(await service.sourceImage(of: byDevice)?.path == "/Users/alex/Other.dmg")
        #expect(await service.sourceImage(of: DeviceFixtures.record(.usbDrive, name: "Installer")) == nil)
        #expect(try await service.attachedImages().count == 2)
    }

    @Test func infoOutputWithLeadingTextIsParsed() {
        let text = "hdiutil: WARNING: deprecated\n" + Self.infoPlist([("/tmp/a.dmg", [["dev-entry": "disk30"]])])
        let images = AttachedDiskImage.parseInfo(Data(text.utf8))
        #expect(images.map(\.imageURL.path) == ["/tmp/a.dmg"])
        #expect(images.first?.entities.map(\.bsdName) == ["disk30"])
        #expect(AttachedDiskImage.parseInfo(Data("garbage".utf8)).isEmpty)
    }

    @Test func verifyCommand() async throws {
        let runner = DeviceScriptedRunner()
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        try await service.verify(Self.image, password: DiskPassword("pw"))
        #expect(runner.requests.last?.arguments == ["verify", "-stdinpass", "/tmp/Installer.dmg"])
        #expect(runner.requests.last?.standardInput == Data("pw".utf8))
        runner.on("hdiutil", ["verify"], output: "", error: "checksum mismatch", status: 1)
        await #expect(throws: ExplorerError.self) { try await service.verify(Self.image) }
    }

    // MARK: New disk image from a folder (DEV-039)

    @Test func newImagesGetUniqueNames() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Folder")
        let service = DiskImageService(runner: DeviceScriptedRunner(), usesDiskutilImage: false)
        let first = await LocalizationOverride.withLanguage("en") {
            await service.destinationURL(forFolder: folder, options: DiskImageCreationOptions(name: "Folder"))
        }
        #expect(first.lastPathComponent == "Folder.dmg")
        #expect(first.deletingLastPathComponent().path == directory.url.path)
        try directory.createFile("Folder.dmg", contents: "")
        let second = await LocalizationOverride.withLanguage("en") {
            await service.destinationURL(forFolder: folder, options: DiskImageCreationOptions(name: "Folder"))
        }
        #expect(second.lastPathComponent == "Folder (2).dmg")
        let sparse = await service.destinationURL(forFolder: folder, options: DiskImageCreationOptions(name: "Folder", format: .sparse,
                                                                                                        destination: directory.url("Out")))
        #expect(sparse.lastPathComponent == "Folder.sparseimage")
        #expect(sparse.deletingLastPathComponent().lastPathComponent == "Out")
        #expect(DiskImageService.sanitizedName("a/b:c") == "a-b-c")
        // NAV-G001: the image file keeps a "/" of the display name as ":" (shown as "/"); the
        // volume name has no separators.
        let slashed = await service.destinationURL(forFolder: folder, options: DiskImageCreationOptions(name: " AC/DC "))
        #expect(slashed.lastPathComponent == "AC:DC.dmg")
        #expect(DiskImageService.imageFileName("a:b", format: .compressed) == "a-b.dmg")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.imageFileName(" ", format: .sparse) } == "Disk Image.sparseimage")
        #expect(DiskImageService.createRequest(folder: folder, output: slashed, options: DiskImageCreationOptions(name: "AC/DC")).arguments
            .contains("AC-DC"))
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.sanitizedName("  ") } == "Disk Image")
    }

    @Test func createArgumentsPassThePasswordOnStandardInput() {
        let folder = URL(fileURLWithPath: "/tmp/Folder")
        let output = URL(fileURLWithPath: "/tmp/Folder.dmg")
        let plain = DiskImageService.createRequest(folder: folder, output: output, options: DiskImageCreationOptions(name: "Folder"))
        #expect(plain.arguments == ["create", "-srcfolder", "/tmp/Folder", "-format", "UDZO", "-volname", "Folder", "-puppetstrings", "/tmp/Folder.dmg"])
        #expect(plain.standardInput == nil)
        #expect(plain.timeout == nil)
        let encrypted = DiskImageService.createRequest(folder: folder, output: output, options: DiskImageCreationOptions(
            name: "Folder", format: .readWrite, encryption: .aes256, password: DiskPassword("secret")))
        #expect(encrypted.arguments == ["create", "-srcfolder", "/tmp/Folder", "-format", "UDRW", "-volname", "Folder", "-puppetstrings",
                                        "-encryption", "AES-256", "-stdinpass", "/tmp/Folder.dmg"])
        #expect(encrypted.standardInput == Data("secret".utf8))
    }

    @Test func encryptionWithoutAPasswordIsRefused() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Folder")
        let service = DiskImageService(runner: DeviceScriptedRunner(), usesDiskutilImage: false)
        await #expect(throws: ExplorerError.self) {
            _ = try await service.createImage(fromFolder: folder, options: DiskImageCreationOptions(name: "Folder", encryption: .aes128))
        }
    }

    @Test func creationReportsProgressAndRemovesFailedImages() async throws {
        let directory = try TemporaryDirectory()
        let folder = try directory.createFolder("Folder")
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["create"], output: "PERCENT:-1\nPERCENT:12.5\nPERCENT:100\ncreated\n")
        let service = DiskImageService(runner: runner, usesDiskutilImage: false)
        let fractions = DeviceValueRecorder<Double?>()
        let output = try await service.createImage(fromFolder: folder, options: DiskImageCreationOptions(name: "Folder")) { fractions.append($0) }
        #expect(output.lastPathComponent == "Folder.dmg")
        #expect(fractions.values == [nil, 0.125, 1, 1])
        runner.on("hdiutil", ["create"]) { request in
            // hdiutil leaves a partial image behind before it fails.
            try Data("partial".utf8).write(to: URL(fileURLWithPath: request.arguments.last ?? ""))
            return ProcessResult(exitStatus: 1, standardError: Data("hdiutil: create failed - no space".utf8))
        }
        do {
            _ = try await service.createImage(fromFolder: folder, options: DiskImageCreationOptions(name: "Folder"))
            Issue.record("a failed create throws")
        } catch let error as ExplorerError {
            #expect(error.kind == .processFailed(exitStatus: 1))
            #expect(error.underlyingDescription == "hdiutil: create failed - no space")
        }
        #expect(!directory.exists("Folder.dmg"), "the partial image is removed")
    }

    @Test func puppetStringsLines() {
        #expect(DiskImageService.puppetStringsLine("PERCENT:42.5") == .progress(0.425))
        #expect(DiskImageService.puppetStringsLine("PERCENT:-1") == .progress(nil))
        #expect(DiskImageService.puppetStringsLine("PERCENT:250") == .progress(1))
        #expect(DiskImageService.puppetStringsLine("MESSAGE:Preparing") == .other)
        #expect(DiskImageService.puppetStringsLine("PERCENT:x") == .other)
    }

    // MARK: Passwords and texts

    @Test func keychainAccountsAreHashesOfThePath() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Secret.dmg", contents: "")
        let account = DevicePasswordKeys.diskImageAccount(for: file)
        #expect(account.count == 64)
        #expect(account.allSatisfy { $0.isHexDigit })
        #expect(!account.contains("Secret"))
        #expect(DevicePasswordKeys.diskImageAccount(for: file) == account)
        let link = try directory.createSymlink("Link.dmg", to: file.path)
        #expect(DevicePasswordKeys.diskImageAccount(for: link) == account, "the same image through a link")
        #expect(DevicePasswordKeys.diskImageAccount(for: directory.url("Other.dmg")) != account)
        #expect(DiskPassword("x").description == "••••")
        #expect(DiskPassword("x").debugDescription == "DiskPassword(••••)")
        #expect(!String(describing: DiskImageAttachOptions(password: DiskPassword("hunter2"))).contains("hunter2"))
    }

    @Test func texts() {
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.mountingText("Installer") } == "Mounting “Installer”…")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.mountingText("Installer") } == "„Installer“ wird aktiviert\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.verifyingText } == "Verifying…")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.verifyingText } == "Überprüfen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.mountFailedMessage("A") } == "“A” couldn’t be mounted.")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.mountFailedMessage("A") } == "„A“ konnte nicht aktiviert werden.")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.passwordPrompt("A") } == "Enter a password to access “A”.")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.passwordPrompt("A") } == "Gib ein Passwort ein, um auf „A“ zuzugreifen.")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.rememberPasswordLabel } == "Remember password in my keychain")
        #expect(LocalizationOverride.withLanguage("en") { [DiskImageService.agreeButtonTitle, DiskImageService.disagreeButtonTitle] } == ["Agree", "Disagree"])
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.sourceLine("/x.dmg") } == "Festplattenimage: /x.dmg")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.showDiskImageTitle } == "Show Disk Image")
        #expect(LocalizationOverride.withLanguage("de") { DiskImageService.showDiskImageTitle } == "Image zeigen")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageService.newImageTitle(folderName: "Folder") } == "New Disk Image from “Folder”…")
        #expect(LocalizationOverride.withLanguage("en") { DiskImageCreationFormat.allCases.map(\.localizedTitle) }
            == ["Compressed", "Compressed (LZFSE)", "Compressed (LZMA)", "Compressed (bzip2)", "Read-only", "Read/write", "Sparse disk image"])
        #expect(LocalizationOverride.withLanguage("de") { DiskImageEncryption.allCases.map(\.localizedTitle) }
            == ["Keine", "128-Bit-AES-Verschlüsselung", "256-Bit-AES-Verschlüsselung (sicherer, aber langsamer)"])
        #expect(DiskImageCreationFormat.compressed.fileExtension == "dmg")
        #expect(DiskImageCreationFormat.sparse.fileExtension == "sparseimage")
    }
}

/// Collects values from a `@Sendable` callback.
final class DeviceValueRecorder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Value] = []

    func append(_ value: Value) { lock.withLock { items.append(value) } }
    var values: [Value] { lock.withLock { items } }
}

/// Real disk images created, attached and detached with `hdiutil` inside a temporary folder
/// (6.8.20 rule 6). Images are attached with `nobrowse` at a mount point inside the test folder,
/// so they never appear in Finder.
@Suite(.timeLimit(.minutes(3)), .serialized, .enabled(if: DeviceDiskImageSupport.isAvailable))
struct DiskImageIntegrationTests {
    /// Runs one step of an integration test and records the tool's output when it fails, so a
    /// transient `hdiutil`/`diskutil` failure is diagnosable from the test log.
    static func step<T: Sendable>(_ name: String, _ body: () async throws -> T) async throws -> T {
        do {
            return try await body()
        } catch let error as ExplorerError {
            Issue.record("\(name) failed: \(error.kind) \(error.underlyingDescription ?? "-")")
            throw error
        }
    }

    /// Detaches what is still attached of a test image after a failed step, so a failing test
    /// never leaves an attached image behind.
    static func detachLeftovers(of image: URL, service: DiskImageService) async {
        if let whole = await service.attachedImage(for: image)?.wholeDiskBSDName {
            try? await service.detach(wholeDiskBSDName: whole, force: true)
        }
    }

    /// How often an image file is attached (`hdiutil info`); never more than once.
    static func attachmentCount(of image: URL, service: DiskImageService) async -> Int? {
        let path = image.standardizedFileURL.resolvingSymlinksInPath().path
        return (try? await service.attachedImages())?.filter { $0.imageURL.standardizedFileURL.resolvingSymlinksInPath().path == path }.count
    }

    @Test func createAttachAndDetachAnImage() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Folder/hello.txt", contents: "hello")
        let runner = DeviceRecordingRunner()
        let service = DiskImageService(runner: runner)
        let image = try await Self.step("create") {
            try await LocalizationOverride.withLanguage("en") {
                try await service.createImage(fromFolder: directory.url("Folder"), options: DiskImageCreationOptions(name: "Folder"))
            }
        }
        #expect(image.lastPathComponent == "Folder.dmg")
        #expect(FileManager.default.fileExists(atPath: image.path))
        #expect(await service.isEncrypted(image) == false)
        #expect(await service.hasLicenseAgreement(image) == false)
        #expect(await service.support(of: image) == .supported)

        let mountPoint = directory.url("mnt")
        let result = try await Self.step("attach") {
            try await service.attach(image, options: DiskImageAttachOptions(verify: false, mountPoint: mountPoint))
        }
        // Usually a fresh attach; under load DiskImages may still hold the attachment that
        // `hdiutil imageinfo` made above, and attach then mounts the volume on it instead.
        guard case .attached(let attached, _) = result, let whole = attached.wholeDiskBSDName,
              attached.mountPoints.map(\.lastPathComponent) == ["mnt"] else {
            Issue.record("attach failed: \(result)")
            await Self.detachLeftovers(of: image, service: service)
            return
        }
        do {
            #expect(FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent("hello.txt").path))
            #expect(await service.attachedImage(for: image) != nil)
            #expect(await Self.attachmentCount(of: image, service: service) == 1)
            let again = try await Self.step("attach again") {
                try await service.attach(image, options: DiskImageAttachOptions(mountPoint: mountPoint))
            }
            guard case .attached(_, true) = again else {
                Issue.record("an attached image is not attached twice: \(again)")
                try? await service.detach(wholeDiskBSDName: whole, force: true)
                return
            }
            #expect(await service.sourceImage(ofBSDName: whole)?.resolvingSymlinksInPath().path == image.resolvingSymlinksInPath().path)
            try await Self.step("eject") { try await service.detach(wholeDiskBSDName: whole) }
        } catch {
            try? await service.detach(wholeDiskBSDName: whole, force: true)
            throw error
        }
        #expect(await service.attachedImage(for: image) == nil)
        let second = try await Self.step("create again") {
            try await LocalizationOverride.withLanguage("en") {
                try await service.createImage(fromFolder: directory.url("Folder"), options: DiskImageCreationOptions(name: "Folder"))
            }
        }
        #expect(second.lastPathComponent == "Folder (2).dmg")
    }

    @Test func encryptedImagesUseStandardInputOnly() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Secret/data.txt", contents: "secret data")
        let runner = DeviceRecordingRunner()
        let store = DeviceMemoryPasswordStore()
        let service = DiskImageService(runner: runner, passwords: store)
        let password = "correct horse battery"
        let image = try await Self.step("create") {
            try await service.createImage(fromFolder: directory.url("Secret"), options: DiskImageCreationOptions(
                name: "Secret", encryption: .aes256, password: DiskPassword(password)))
        }
        #expect(await service.isEncrypted(image))
        let mountPoint = directory.url("mnt")
        #expect(try await service.attach(image, options: DiskImageAttachOptions(verify: false, mountPoint: mountPoint)) == .needsPassword)
        do {
            _ = try await service.attach(image, options: DiskImageAttachOptions(verify: false, password: DiskPassword("wrong"), mountPoint: mountPoint))
            Issue.record("a wrong password must fail")
        } catch let error as ExplorerError {
            #expect(error.kind == .accessDenied)
        }
        let result = try await Self.step("attach with password") {
            try await service.attach(image, options: DiskImageAttachOptions(verify: false, password: DiskPassword(password),
                                                                          remembersPassword: true, mountPoint: mountPoint))
        }
        guard case .attached(let attached, _) = result, let whole = attached.wholeDiskBSDName else {
            Issue.record("attach with the password failed: \(result)")
            await Self.detachLeftovers(of: image, service: service)
            return
        }
        #expect(FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent("data.txt").path))
        do {
            try await Self.step("eject") { try await service.detach(wholeDiskBSDName: whole) }
        } catch {
            try? await service.detach(wholeDiskBSDName: whole, force: true)
            throw error
        }
        #expect(store.count == 1)
        for request in runner.requests {
            #expect(!request.arguments.contains { $0.contains("correct horse") }, "no password in \(request.arguments)")
        }
        let remembered = try await Self.step("attach with the remembered password") {
            try await service.attach(image, options: DiskImageAttachOptions(verify: false, mountPoint: mountPoint))
        }
        guard case .attached(let again, _) = remembered, let againWhole = again.wholeDiskBSDName else {
            Issue.record("the remembered password is used: \(remembered)")
            await Self.detachLeftovers(of: image, service: service)
            return
        }
        try await Self.step("eject again") { try await service.detach(wholeDiskBSDName: againWhole, force: true) }
    }

    /// DEV-033: "An already attached image is not attached twice; its volume opens." An image
    /// attached without its volume (as `hdiutil imageinfo` or another app's `-nomount` leaves it)
    /// is mounted on that attachment, with `diskutil image attach` on macOS 27 too.
    @Test func anImageAttachedWithoutItsVolumeIsMountedOnThatAttachment() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Folder/hello.txt", contents: "hello")
        let image = directory.url("Folder.dmg")
        let create = try await DeviceDiskImageSupport.fixture([
            "create", "-srcfolder", directory.url("Folder").path, "-format", "UDZO", "-volname", "Folder", image.path,
        ], output: image)
        try #require(create.succeeded, "\(create.standardErrorText)")
        let attach = try await DeviceDiskImageSupport.fixture(["attach", "-plist", "-nomount", "-nobrowse", "-noverify", image.path])
        try #require(attach.succeeded, "\(attach.standardErrorText)")
        let entities = AttachedDiskImage.parseEntities(DeviceSupport.propertyList(in: attach.standardOutput))
        let whole = try #require(AttachedDiskImage(imageURL: image, entities: entities).wholeDiskBSDName)
        let runner = DeviceRecordingRunner()
        let service = DiskImageService(runner: runner)
        let mountPoint = directory.url("mnt")
        let result: DiskImageAttachResult
        do {
            result = try await Self.step("open the attached image") {
                try await service.attach(image, options: DiskImageAttachOptions(mountPoint: mountPoint))
            }
        } catch {
            try? await service.detach(wholeDiskBSDName: whole, force: true)
            throw error
        }
        var opened: AttachedDiskImage?
        var wasAlreadyAttached = false
        if case .attached(let attached, let again) = result {
            opened = attached
            wasAlreadyAttached = again
        }
        #expect(wasAlreadyAttached, "\(result)")
        #expect(opened?.wholeDiskBSDName == whole, "the volume is mounted on the existing attachment")
        #expect(opened?.mountPoints.map(\.lastPathComponent) == ["mnt"])
        #expect(FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent("hello.txt").path))
        #expect(await Self.attachmentCount(of: image, service: service) == 1, "never attached twice")
        #expect(runner.requests.allSatisfy { $0.executable.path != "/usr/sbin/diskutil" })
        try await service.detach(wholeDiskBSDName: whole, force: true)
        #expect(await service.attachedImage(for: image) == nil)
    }

    @Test func isoImagesAreReadOnly() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Disc/readme.txt", contents: "iso")
        let iso = directory.url("disc.iso")
        let make = try await DeviceDiskImageSupport.fixture(["makehybrid", "-iso", "-joliet", "-o", iso.path, directory.url("Disc").path],
                                                            output: iso)
        try #require(make.succeeded, "\(make.standardErrorText)")
        let service = DiskImageService(runner: DeviceRecordingRunner())
        let mountPoint = directory.url("mnt")
        let result = try await service.attach(iso, options: DiskImageAttachOptions(verify: false, mountPoint: mountPoint))
        guard case .attached(let attached, _) = result, let whole = attached.wholeDiskBSDName else {
            Issue.record("attach failed: \(result)")
            await DiskImageIntegrationTests.detachLeftovers(of: iso, service: service)
            return
        }
        #expect(!attached.isWritable)
        #expect(!FileManager.default.isWritableFile(atPath: mountPoint.path))
        #expect(FileManager.default.fileExists(atPath: mountPoint.appendingPathComponent("readme.txt").path))
        try await service.detach(wholeDiskBSDName: whole, force: true)
    }
}

/// DEV-034 and DEV-005 with real images: a fixed VHD mounts as a raw image, and an attached image
/// without a mounted file system is an "empty drive".
@Suite(.timeLimit(.minutes(3)), .serialized, .enabled(if: DeviceDiskImageSupport.isAvailable))
struct DiskImageRawIntegrationTests {
    /// A FAT volume without a partition map (`-layout NONE`).
    static func makeFATImage(named name: String, volumeName: String, in directory: TemporaryDirectory) async throws -> URL {
        let image = directory.url(name + ".dmg")
        let create = try await DeviceDiskImageSupport.fixture([
            "create", "-size", "8m", "-layout", "NONE", "-fs", "MS-DOS", "-volname", volumeName, image.path,
        ], output: image)
        try #require(create.succeeded, "\(create.standardErrorText)")
        return image
    }

    @Test func aFixedVHDMountsAsARawImage() async throws {
        let directory = try TemporaryDirectory()
        let dmg = try await Self.makeFATImage(named: "raw", volumeName: "RAWVOL", in: directory)
        let raw = directory.url("raw.cdr")
        let convert = try await DeviceDiskImageSupport.fixture(["convert", dmg.path, "-format", "UDTO", "-o", raw.path], output: raw)
        try #require(convert.succeeded, "\(convert.standardErrorText)")
        var data = try Data(contentsOf: raw)
        data.append(DiskImageServiceTests.vhdFooter(type: 2))
        let vhd = try directory.createFile("fixed.vhd", data: data)
        let service = DiskImageService(runner: DeviceRecordingRunner())
        #expect(await service.support(of: vhd) == .supported)
        let result = try await service.attach(vhd, options: DiskImageAttachOptions(verify: false, mountPoint: directory.url("mnt")))
        guard case .attached(let attached, _) = result, let whole = attached.wholeDiskBSDName else {
            Issue.record("the fixed VHD mounts: \(result)")
            return
        }
        #expect(attached.mountPoints.map(\.lastPathComponent) == ["mnt"])
        try await service.detach(wholeDiskBSDName: whole, force: true)

        var dynamic = Data(repeating: 0, count: 4_096)
        dynamic.append(DiskImageServiceTests.vhdFooter(type: 3))
        let dynamicVHD = try directory.createFile("dynamic.vhd", data: dynamic)
        #expect(await service.support(of: dynamicVHD) == .unsupportedVirtualDisk)
        await #expect(throws: ExplorerError.self) { _ = try await service.attach(dynamicVHD) }
    }

    @Test func anImageWithoutAMountedFileSystemIsAnEmptyDrive() async throws {
        let directory = try TemporaryDirectory()
        let image = try await Self.makeFATImage(named: "empty", volumeName: "NOMOUNT", in: directory)
        let attach = try await DeviceDiskImageSupport.fixture(["attach", "-plist", "-nomount", "-nobrowse", image.path])
        try #require(attach.succeeded, "\(attach.standardErrorText)")
        let entities = AttachedDiskImage.parseEntities(DeviceSupport.propertyList(in: attach.standardOutput))
        let whole = try #require(AttachedDiskImage(imageURL: image, entities: entities).wholeDiskBSDName)
        let images = DiskImageService(runner: ProcessRunner())
        do {
            let service = VolumeService(dependencies: .init(diskArbitration: DiskArbitrationSession(), rootProbe: DeviceFakeRootProbe()))
            let hidden = await service.volumes()
            #expect(!hidden.unmountedDisks.contains { $0.wholeDiskBSDName == whole }, "view.hideEmptyDrives hides it by default")
            try await eventually(timeout: .seconds(10)) {
                await service.unmountedDisks().contains { $0.wholeDiskBSDName == whole }
            }
            let shown = await service.volumes(options: VolumeListingOptions(hidesEmptyDrives: false))
            let disk = try #require(shown.unmountedDisks.first { $0.wholeDiskBSDName == whole })
            #expect(disk.isDiskImage)
            #expect(disk.isMountable, "Mount is offered")
            #expect(disk.volumeKind == "msdos")
            #expect(!disk.isUnreadable)
            #expect(VolumeNaming.displayName(for: disk) == "NOMOUNT")
            #expect(LocalizationOverride.withLanguage("de") { VolumeNaming.notMountedStatus } == "Nicht aktiviert")
        } catch {
            try? await images.detach(wholeDiskBSDName: whole, force: true)
            throw error
        }
        try await images.detach(wholeDiskBSDName: whole, force: true)
    }
}

/// The fixture steps of the disk-image integration tests (DeviceDiskImageSupport.fixture) survive
/// DiskImages' transient refusals under load, without hiding a step that keeps failing.
@Suite(.timeLimit(.minutes(1)))
struct DiskImageFixtureStepTests {
    static let busy = "hdiutil: create failed - Resource temporarily unavailable"

    @Test func aTransientFailureRunsTheStepAgainWithoutTheHalfWrittenImage() async throws {
        let directory = try TemporaryDirectory()
        let image = directory.url("fixture.dmg")
        let leftovers = DeviceValueRecorder<Bool>()
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["create"]) { request in
            leftovers.append(FileManager.default.fileExists(atPath: image.path))
            guard leftovers.values.count >= 2 else {
                // DiskImages leaves a partial image behind before it refuses.
                try Data("partial".utf8).write(to: image)
                return ProcessResult(exitStatus: 1, standardError: Data(Self.busy.utf8))
            }
            return ProcessResult(exitStatus: 0, standardOutput: Data("created: \(request.arguments.last ?? "")\n".utf8))
        }
        let result = try await DeviceDiskImageSupport.fixture(["create", "-size", "8m", image.path], output: image, runner: runner)
        #expect(result.succeeded)
        #expect(runner.requests(for: "hdiutil").count == 2, "the refused step runs once more")
        #expect(leftovers.values == [false, false], "the half-written image is removed before the next attempt")
        #expect(runner.requests.allSatisfy { $0.executable.path == "/usr/bin/hdiutil" })
    }

    @Test func aStepThatKeepsFailingReportsItsLastErrorAfterTheLastAttempt() async throws {
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["attach"], output: "", error: Self.busy, status: 1)
        let result = try await DeviceDiskImageSupport.fixture(["attach", "-nomount", "/tmp/none.dmg"], runner: runner)
        #expect(!result.succeeded)
        #expect(result.standardErrorText == Self.busy, "the caller's #require shows the tool's message")
        #expect(runner.requests(for: "hdiutil").count == DeviceDiskImageSupport.fixtureAttempts)
    }

    @Test func aSuccessfulStepRunsOnce() async throws {
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["makehybrid"], output: "")
        let result = try await DeviceDiskImageSupport.fixture(["makehybrid", "-iso", "-o", "/tmp/a.iso", "/tmp/A"], runner: runner)
        #expect(result.succeeded)
        #expect(runner.requests(for: "hdiutil").count == 1)
    }
}
