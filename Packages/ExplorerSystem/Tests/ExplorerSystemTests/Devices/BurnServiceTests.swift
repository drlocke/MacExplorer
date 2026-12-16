import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// Fixed optical drives ("fake DRDevice").
struct DeviceFakeDrives: OpticalDriveProviding {
    var list: [OpticalDrive]
    func drives() -> [OpticalDrive] { list }
}

/// DEV-037, DEV-038, DEV-040: optical drives, burning and erasing (argument capture; burning
/// real media is a manual test).
@Suite(.timeLimit(.minutes(3)))
struct BurnServiceTests {
    static let burner = OpticalDrive(id: "IODeviceTree:/burner", name: "HL-DT-ST DVDRW GX50N", canWriteCD: true, canWriteDVD: true,
                                     mediaState: .present, isBlank: true, isErasable: true, mediaBSDName: "disk7")
    static let reader = OpticalDrive(id: "IODeviceTree:/reader", name: "BD-ROM", mediaState: .none)

    @Test func burnImageIsShownOnlyWithABurner() async {
        let runner = DeviceScriptedRunner()
        #expect(await BurnService(drives: DeviceFakeDrives(list: []), runner: runner).burners().isEmpty)
        #expect(await BurnService(drives: DeviceFakeDrives(list: [Self.reader]), runner: runner).burners().isEmpty)
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.reader, Self.burner]), runner: runner)
        #expect(await service.burners().map(\.id) == [Self.burner.id])
        #expect(await service.opticalDrives().count == 2)
        #expect(Self.burner.isBurner && !Self.reader.isBurner)
        #expect(Self.reader.isEmpty, "an empty drive is listed only with view.hideEmptyDrives off")
        #expect(!Self.burner.isEmpty)
    }

    @Test func burnOptionsDefaultToVerifyAndEject() {
        let defaults = BurnOptions()
        #expect(defaults.verifies && defaults.ejects)
        let request = BurnService.burnRequest(image: URL(fileURLWithPath: "/tmp/disc.iso"), options: defaults)
        #expect(request.executable.path == "/usr/bin/hdiutil")
        #expect(request.arguments == ["burn", "/tmp/disc.iso", "-verifyburn", "-eject", "-puppetstrings"])
        #expect(request.timeout == nil)
        let quick = BurnService.burnRequest(image: URL(fileURLWithPath: "/tmp/disc.iso"), options: BurnOptions(verifies: false, ejects: false))
        #expect(quick.arguments == ["burn", "/tmp/disc.iso", "-noverifyburn", "-noeject", "-puppetstrings"])
    }

    @Test func burningReportsProgress() async throws {
        let runner = DeviceScriptedRunner()
        runner.on("hdiutil", ["burn"], output: "PERCENT:-1\nPERCENT:50\nPERCENT:100\n")
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.burner]), runner: runner)
        let progress = DeviceValueRecorder<Double?>()
        try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso")) { progress.append($0) }
        #expect(progress.values == [nil, 0.5, 1, 1])
        runner.on("hdiutil", ["burn"], output: "", error: "hdiutil: burn failed - no media", status: 1)
        do {
            try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso"))
            Issue.record("the burn fails")
        } catch let error as ExplorerError {
            #expect(error.kind == .processFailed(exitStatus: 1))
            #expect(error.underlyingDescription == "hdiutil: burn failed - no media")
        }
    }

    @Test func finishBurningMastersAHybridImage() async throws {
        let directory = try TemporaryDirectory()
        let first = try directory.createFile("Items/a.txt", contents: "a")
        let second = try directory.createFolder("Items/Folder")
        let runner = DeviceScriptedRunner()
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.burner]), runner: runner)
        let work = directory.url("Work")
        try await LocalizationOverride.withLanguage("en") {
            try await service.burnFiles([first, second], title: "  ", workDirectory: work)
        }
        let tools = runner.requests.map(\.executable.lastPathComponent)
        #expect(tools == ["ditto", "ditto", "hdiutil", "hdiutil"])
        #expect(runner.requests[0].arguments == [first.path, work.appendingPathComponent("Staging/a.txt").path])
        #expect(runner.requests[2].arguments == ["makehybrid", "-iso", "-joliet", "-udf", "-default-volume-name", "Untitled Disc", "-o",
                                                 work.appendingPathComponent("Disc.iso").path, work.appendingPathComponent("Staging").path])
        #expect(runner.requests[3].arguments.first == "burn")
        #expect(!FileManager.default.fileExists(atPath: work.appendingPathComponent("Staging").path), "temporary files are removed")
        runner.on("ditto", output: "", error: "ditto: no space", status: 1)
        await #expect(throws: ExplorerError.self) { try await service.burnFiles([first], title: "Backup", workDirectory: work) }
        #expect(!FileManager.default.fileExists(atPath: work.appendingPathComponent("Staging").path))
    }

    @Test func eraseAndEject() async throws {
        let runner = DeviceScriptedRunner()
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.burner]), runner: runner)
        try await service.eraseDisc(quick: true)
        try await service.eraseDisc(quick: false)
        try await service.ejectDrive()
        #expect(runner.requests.map(\.arguments) == [["erase", "quick"], ["erase", "full"], ["eject"]])
        #expect(runner.requests.allSatisfy { $0.executable.path == "/usr/bin/drutil" })
    }

    // MARK: The chosen drive (DEV-037, DEV-038, DEV-040)

    static let secondBurner = OpticalDrive(id: "IODeviceTree:/second", name: "PIONEER BD-RW BDR-XD08", canWriteCD: true, canWriteDVD: true,
                                           canWriteBD: true, mediaState: .present, isBlank: true)

    @Test func burnImageUsesTheBurnerChosenInTheSheet() async throws {
        let runner = DeviceScriptedRunner()
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.reader, Self.burner, Self.secondBurner]), runner: runner)
        try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso"), device: Self.secondBurner.id,
                                    options: BurnOptions(verifies: true, ejects: false))
        #expect(runner.requests.map(\.arguments) == [["burn", "/tmp/disc.iso", "-device", "IODeviceTree:/second", "-verifyburn", "-noeject",
                                                      "-puppetstrings"]])
        try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso"), device: Self.burner.id)
        #expect(runner.requests.last?.arguments == ["burn", "/tmp/disc.iso", "-device", "IODeviceTree:/burner", "-verifyburn", "-eject",
                                                    "-puppetstrings"])
        try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso"))
        #expect(runner.requests.last?.arguments.contains("-device") == false, "without a choice hdiutil takes the first burner")
        #expect(BurnService.burnRequest(image: URL(fileURLWithPath: "/tmp/a.iso"), device: "IODeviceTree:/x", options: BurnOptions()).arguments
            == ["burn", "/tmp/a.iso", "-device", "IODeviceTree:/x", "-verifyburn", "-eject", "-puppetstrings"])
    }

    @Test func aDisconnectedOrReadOnlyDriveIsNotBurned() async throws {
        let runner = DeviceScriptedRunner()
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.reader, Self.burner]), runner: runner)
        let gone = await #expect(throws: ExplorerError.self) {
            try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso"), device: Self.secondBurner.id)
        }
        #expect(gone?.kind == .deviceGone)
        #expect(gone?.underlyingDescription == Self.secondBurner.id, "the IORegistry path is only in More details")
        #expect(gone?.itemName == nil)
        let reader = await #expect(throws: ExplorerError.self) {
            try await service.burnImage(URL(fileURLWithPath: "/tmp/disc.iso"), device: Self.reader.id)
        }
        #expect(reader?.kind == .unsupported)
        #expect(reader?.itemName == "BD-ROM")
        #expect(runner.requests.isEmpty, "hdiutil never runs for a drive that cannot burn")
    }

    @Test func finishBurningWritesOnTheChosenBurner() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("Items/a.txt", contents: "a")
        let runner = DeviceScriptedRunner()
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.burner, Self.secondBurner]), runner: runner)
        let work = directory.url("Work")
        try await service.burnFiles([file], title: "Backup", workDirectory: work, device: Self.secondBurner.id)
        let burn = try #require(runner.requests(for: "hdiutil").last)
        #expect(burn.arguments.prefix(4) == ["burn", work.appendingPathComponent("Disc.iso").path, "-device", "IODeviceTree:/second"])
        let other = BurnService(drives: DeviceFakeDrives(list: [Self.burner]), runner: runner)
        let before = runner.requests.count
        await #expect(throws: ExplorerError.self) {
            try await other.burnFiles([file], title: "Backup", workDirectory: work, device: Self.secondBurner.id)
        }
        #expect(runner.requests.count == before, "nothing is copied for a burner that is gone")
        #expect(!FileManager.default.fileExists(atPath: work.appendingPathComponent("Staging").path))
    }

    @Test func ejectAndEraseActOnTheChosenDrive() async throws {
        let runner = DeviceScriptedRunner()
        let service = BurnService(drives: DeviceFakeDrives(list: [Self.reader, Self.burner, Self.secondBurner]), runner: runner)
        try await service.ejectDrive(id: Self.burner.id)
        try await service.ejectDrive(id: Self.reader.id)
        try await service.ejectDrive(id: Self.secondBurner.id)
        try await service.eraseDisc(quick: true, drive: Self.secondBurner.id)
        try await service.eraseDisc(quick: false, drive: Self.burner.id)
        #expect(runner.requests.map(\.arguments) == [
            ["-drive", "2", "eject"], ["-drive", "1", "eject"], ["-drive", "3", "eject"],
            ["-drive", "3", "erase", "quick"], ["-drive", "2", "erase", "full"],
        ], "drutil numbers the drives from 1 in DiscRecording's order")
        #expect(runner.requests.allSatisfy { $0.executable.path == "/usr/bin/drutil" })
        #expect(runner.requests.prefix(3).allSatisfy { $0.timeout == .seconds(60) })
        let gone = await #expect(throws: ExplorerError.self) { try await service.ejectDrive(id: "IODeviceTree:/unplugged") }
        #expect(gone?.kind == .deviceGone)
        await #expect(throws: ExplorerError.self) { try await service.eraseDisc(quick: true, drive: "IODeviceTree:/unplugged") }
        #expect(runner.requests.count == 5, "drutil never runs for a drive that is gone")
        let reader = await #expect(throws: ExplorerError.self) { try await service.eraseDisc(quick: true, drive: Self.reader.id) }
        #expect(reader?.kind == .unsupported)
        #expect(reader?.itemName == "BD-ROM")
        #expect(reader?.underlyingDescription == Self.reader.id, "the IORegistry path is only in More details")
        #expect(runner.requests.count == 5, "drutil never erases in a drive that cannot write")
        runner.on("drutil", ["-drive", "2", "eject"], output: "", error: "drutil: eject failed", status: 1)
        let failed = await #expect(throws: ExplorerError.self) { try await service.ejectDrive(id: Self.burner.id) }
        #expect(failed?.kind == .processFailed(exitStatus: 1))
    }

    @Test func realDiscRecordingDrivesCanBeListed() {
        // A Mac without an optical drive lists none; the call itself must work.
        let drives = DiscRecordingDrives().drives()
        #expect(drives.allSatisfy { !$0.id.isEmpty || $0.name.isEmpty })
    }

    @Test func texts() {
        let english = LocalizationOverride.withLanguage("en") {
            [BurnService.burnImageTitle, BurnService.burnToDiscTitle, BurnService.finishBurningTitle, BurnService.eraseDiscTitle,
             BurnService.quickEraseTitle, BurnService.fullEraseTitle, BurnService.verifyTitle, BurnService.ejectWhenDoneTitle,
             BurnService.closeAfterBurningTitle, BurnService.stagingFolderName]
        }
        #expect(english == ["Burn Disc Image…", "Burn to Disc…", "Finish Burning…", "Erase Disc…", "Quick", "Full", "Verify disc after burning",
                            "Eject when done", "Close after burning", "Files Ready to Be Written to the Disc"])
        #expect(LocalizationOverride.withLanguage("de") { BurnService.burnImageTitle } == "Image brennen\u{00A0}…")
        #expect(LocalizationOverride.withLanguage("de") { BurnService.verifyTitle } == "Medium nach dem Brennen überprüfen")
    }
}
