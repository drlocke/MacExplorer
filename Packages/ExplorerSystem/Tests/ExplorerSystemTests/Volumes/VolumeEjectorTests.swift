import Darwin
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// Records unmounts by mount point.
final class DeviceFakeUnmounter: VolumeUnmounting, @unchecked Sendable {
    private let lock = NSLock()
    private var calls: [(String, Bool)] = []
    private var failure: (any Error)?

    func fail(with error: (any Error)?) { lock.withLock { failure = error } }
    var unmounts: [(path: String, force: Bool)] { lock.withLock { calls.map { ($0.0, $0.1) } } }

    func unmount(at mountPoint: URL, force: Bool) async throws {
        try lock.withLock {
            calls.append((mountPoint.path, force))
            if let failure { throw failure }
        }
    }
}

/// Fixed blocking processes.
struct DeviceFakeBlockingFinder: BlockingProcessFinding {
    var processes: [BlockingProcess]
    func processes(usingVolumeAt mountPoint: URL) async -> [BlockingProcess] { processes }
}

/// Records release requests.
final class DeviceRecordingReleaser: VolumeReleasing, @unchecked Sendable {
    private let lock = NSLock()
    private var released: [[String]] = []
    private let arbitration: DeviceFakeDiskArbitration?
    private var callsAtRelease: [Int] = []

    init(arbitration: DeviceFakeDiskArbitration? = nil) {
        self.arbitration = arbitration
    }

    var releases: [[String]] { lock.withLock { released } }
    /// The number of DiskArbitration calls made before each release (0 = released first).
    var diskArbitrationCallsBeforeRelease: [Int] { lock.withLock { callsAtRelease } }

    func releaseVolumes(_ volumes: [VolumeRecord]) async {
        let count = arbitration?.recordedCalls.count ?? 0
        lock.withLock {
            released.append(volumes.map(\.mountPoint.path))
            callsAtRelease.append(count)
        }
    }
}

/// DEV-014, DEV-036, DEV-040, DEV-048: unmount and eject with the scope question, busy
/// diagnostics and the removal notification.
@Suite(.timeLimit(.minutes(3)))
struct VolumeEjectorTests {
    static let first = DeviceFixtures.record(.usbDrive, name: "KINGSTON", type: "exfat", uuid: "K1", bsd: "disk4s1", removable: true,
                                             ejectable: true)
    static let second = DeviceFixtures.record(.usbDrive, name: "DATA", type: "exfat", uuid: "K2", bsd: "disk4s2", removable: true,
                                              ejectable: true)
    static let preview = BlockingProcess(pid: 4242, name: "Preview", bundleIdentifier: "com.apple.Preview", openPaths: ["/Volumes/KINGSTON/a.pdf"])

    struct Harness {
        let arbitration = DeviceFakeDiskArbitration()
        let unmounter = DeviceFakeUnmounter()
        let notifier = DeviceRecordingNotifier()
        let releaser: DeviceRecordingReleaser
        let ejector: VolumeEjector

        init(blockers: [BlockingProcess] = [VolumeEjectorTests.preview], notifier withNotifier: Bool = true) {
            releaser = DeviceRecordingReleaser(arbitration: arbitration)
            ejector = VolumeEjector(diskArbitration: arbitration, unmounter: unmounter, blockingProcesses: DeviceFakeBlockingFinder(processes: blockers),
                                    releaser: releaser, notifier: withNotifier ? notifier : nil)
        }
    }

    // MARK: Plans

    @Test func aDiskWithTwoVolumesAsksForTheScope() {
        let harness = Harness()
        let list = VolumeList(volumes: [DeviceFixtures.record(.startup, name: "Macintosh HD", bsd: "disk3s5", physical: "disk0"), Self.first, Self.second])
        let plan = harness.ejector.plan(for: Self.first, in: list)
        #expect(plan.asksForScope)
        #expect(plan.volumeCount == 2)
        #expect(plan.otherVolumesOnDisk.map(\.name) == ["DATA"])
        #expect(plan.method == .disk(physicalWholeDisk: "disk4"))
        #expect(plan.appliesTrashCheck)
        #expect(LocalizationOverride.withLanguage("en") { plan.scopeQuestion }
            == "Do you want to eject “KINGSTON” only, or all 2 volumes on the disk?")
        #expect(LocalizationOverride.withLanguage("de") { plan.scopeQuestion }
            == "Möchtest du nur „KINGSTON“ oder alle 2 Volumes auf dem Datenträger auswerfen?")
        #expect(LocalizationOverride.withLanguage("en") { [EjectPlan.ejectAllButtonTitle, EjectPlan.ejectButtonTitle, EjectPlan.cancelButtonTitle] }
            == ["Eject All", "Eject", "Cancel"])
        #expect(LocalizationOverride.withLanguage("de") { [EjectPlan.ejectAllButtonTitle, EjectPlan.ejectButtonTitle, EjectPlan.cancelButtonTitle] }
            == ["Alle auswerfen", "Auswerfen", "Abbrechen"])
    }

    @Test func aSingleVolumeDoesNotAsk() {
        let plan = Harness().ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first]))
        #expect(!plan.asksForScope)
        #expect(plan.scopeQuestion == nil)
        #expect(plan.volumeCount == 1)
    }

    @Test func plansByVolumeKind() {
        let ejector = Harness().ejector
        let share = DeviceFixtures.record(.network, name: "Photos", type: "smbfs", local: false)
        #expect(ejector.plan(for: share, in: VolumeList(volumes: [share])).method == .network)
        #expect(!ejector.plan(for: share, in: VolumeList(volumes: [share])).appliesTrashCheck, "network volumes never show the Trash sheet")
        let fuse = DeviceFixtures.record(.other, name: "FUSE", type: "macfuse")
        #expect(ejector.plan(for: fuse, in: VolumeList(volumes: [fuse])).method == .unmountOnly)
        let image = DeviceFixtures.record(.diskImage, name: "TESTX", bsd: "disk17s1", physical: "disk16")
        let imagePlan = ejector.plan(for: image, in: VolumeList(volumes: [image]))
        #expect(imagePlan.method == .disk(physicalWholeDisk: "disk16"))
        #expect(!imagePlan.appliesTrashCheck, "disk images never show the Trash sheet")
        let external = DeviceFixtures.record(.externalDisk, name: "T7", bsd: "disk6s1")
        #expect(ejector.plan(for: external, in: VolumeList(volumes: [external])).appliesTrashCheck)
    }

    // MARK: Ejecting

    @Test func ejectingAllVolumesUnmountsTheWholeDiskThenEjectsIt() async throws {
        let harness = Harness()
        let plan = harness.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first, Self.second]))
        let outcome = try await harness.ejector.eject(plan, scope: .allVolumesOnDisk)
        #expect(harness.arbitration.recordedCalls == [.unmount("disk4", [.whole]), .eject("disk4")])
        #expect(outcome.diskEjected)
        #expect(outcome.unmountedVolumes.map(\.name) == ["KINGSTON", "DATA"])
        #expect(harness.releaser.releases == [["/Volumes/KINGSTON", "/Volumes/DATA"]], "MacExplorer releases its own handles first")
        #expect(harness.releaser.diskArbitrationCallsBeforeRelease == [0])
    }

    @Test func ejectingOneVolumeOnlyUnmountsIt() async throws {
        let harness = Harness()
        let plan = harness.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first, Self.second]))
        let outcome = try await harness.ejector.eject(plan, scope: .volumeOnly)
        #expect(harness.arbitration.recordedCalls == [.unmount("disk4s1", [])])
        #expect(!outcome.diskEjected)
        #expect(outcome.unmountedVolumes.map(\.name) == ["KINGSTON"])
        #expect(!outcome.postedRemovalNotification)
        #expect(harness.releaser.releases == [["/Volumes/KINGSTON"]])
    }

    @Test func forceEjectUsesTheForceOption() async throws {
        let harness = Harness()
        let plan = harness.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first]))
        _ = try await harness.ejector.eject(plan, force: true)
        #expect(harness.arbitration.recordedCalls == [.unmount("disk4", [.force, .whole]), .eject("disk4")])
    }

    @Test func networkVolumesAreUnmountedByMountPoint() async throws {
        let harness = Harness()
        let share = DeviceFixtures.record(.network, name: "Photos", type: "smbfs", local: false)
        let outcome = try await harness.ejector.eject(harness.ejector.plan(for: share, in: VolumeList(volumes: [share])), force: true)
        #expect(harness.unmounter.unmounts.map(\.path) == ["/Volumes/Photos"])
        #expect(harness.unmounter.unmounts.map(\.force) == [true])
        #expect(harness.arbitration.recordedCalls.isEmpty)
        #expect(!outcome.diskEjected)
        #expect(harness.notifier.posted.isEmpty)
    }

    @Test func fixedDisksAreUnmountedButNotEjected() async throws {
        let harness = Harness()
        let fixed = DeviceFixtures.record(.externalDisk, name: "T7", bsd: "disk6s1")
        let outcome = try await harness.ejector.eject(harness.ejector.plan(for: fixed, in: VolumeList(volumes: [fixed])))
        #expect(harness.arbitration.recordedCalls == [.unmount("disk6", [.whole])])
        #expect(!outcome.diskEjected)
    }

    @Test func diskImagesAreDetachedWithoutTheRemovalNotification() async throws {
        let harness = Harness()
        let image = DeviceFixtures.record(.diskImage, name: "TESTX", bsd: "disk17s1", physical: "disk16")
        let outcome = try await harness.ejector.eject(harness.ejector.plan(for: image, in: VolumeList(volumes: [image])))
        #expect(harness.arbitration.recordedCalls == [.unmount("disk16", [.whole]), .eject("disk16")])
        #expect(outcome.diskEjected)
        #expect(!outcome.postedRemovalNotification)
        #expect(harness.notifier.posted.isEmpty)
    }

    // MARK: Notification (general.notifications.driveCanBeRemoved)

    @Test func theRemovalNotificationFollowsTheSetting() async throws {
        let on = Harness()
        let outcome = try await on.ejector.eject(on.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first])), notifiesWhenRemovable: true)
        #expect(outcome.postedRemovalNotification)
        #expect(on.notifier.posted.count == 1)
        let off = Harness()
        let silent = try await off.ejector.eject(off.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first])), notifiesWhenRemovable: false)
        #expect(!silent.postedRemovalNotification)
        #expect(off.notifier.posted.isEmpty)
        let denied = VolumeEjector(diskArbitration: DeviceFakeDiskArbitration(), unmounter: DeviceFakeUnmounter(),
                                   blockingProcesses: DeviceFakeBlockingFinder(processes: []), notifier: DeviceRecordingNotifier(authorization: .denied))
        let failedPost = try await denied.eject(denied.plan(for: Self.first, in: VolumeList(volumes: [Self.first])))
        #expect(!failedPost.postedRemovalNotification, "a denied notification never fails the eject")
    }

    @Test func removalNotificationText() {
        let english = LocalizationOverride.withLanguage("en") { VolumeEjector.removalNotification(for: Self.first) }
        #expect(english.body == "“KINGSTON” can now be safely removed.")
        #expect(english.title == "Safe to Remove Hardware")
        #expect(english.userInfo["volumeID"] == "K1")
        let german = LocalizationOverride.withLanguage("de") { VolumeEjector.removalNotification(for: Self.first) }
        #expect(german.body == "„KINGSTON“ kann jetzt sicher entfernt werden.")
    }

    // MARK: Failures

    @Test func aBusyVolumeNamesTheProcessesThatUseIt() async {
        let harness = Harness()
        harness.arbitration.fail("unmount:disk4", with: DiskArbitrationFailure(status: Int32(bitPattern: 0xF8DA_0002), statusString: "Resource busy"))
        let plan = harness.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first]))
        do {
            _ = try await harness.ejector.eject(plan)
            Issue.record("the eject must fail")
        } catch {
            #expect(error.reason == .busy([Self.preview]))
            #expect(error.error.kind == .fileInUse)
            #expect(LocalizationOverride.withLanguage("en") { error.message }
                == "The disk “KINGSTON” wasn’t ejected because one or more programs may be using it.")
            #expect(LocalizationOverride.withLanguage("de") { error.message }
                == "Das Volume „KINGSTON“ wurde nicht ausgeworfen, da es von einem oder mehreren Programmen verwendet wird.")
            #expect(LocalizationOverride.withLanguage("en") { error.processLines } == ["“Preview” is using it."])
            #expect(LocalizationOverride.withLanguage("de") { error.processLines } == ["„Preview“ verwendet es."])
        }
        #expect(!harness.arbitration.recordedCalls.contains(.eject("disk4")))
    }

    @Test func aBusyPOSIXStatusIsBusyToo() {
        let failure = DiskArbitrationFailure(status: Int32(bitPattern: 0x0000_C000 | UInt32(EBUSY)))
        #expect(failure.posixCode == EBUSY)
        #expect(failure.isBusy)
        #expect(failure.explorerError(volumeName: "X", url: nil).kind == .fileInUse)
        let permission = DiskArbitrationFailure(status: Int32(bitPattern: 0xF8DA_0009))
        #expect(permission.isNotPermitted)
        #expect(permission.explorerError(volumeName: "X", url: nil).kind == .accessDenied)
        let posixPermission = DiskArbitrationFailure(status: Int32(bitPattern: 0x0000_C000 | UInt32(EPERM)))
        #expect(posixPermission.isNotPermitted)
        let notFound = DiskArbitrationFailure(status: Int32(bitPattern: 0x0000_C000 | UInt32(ENOENT)), statusString: "gone")
        #expect(notFound.explorerError(volumeName: "X", url: nil).kind == .notFound)
        #expect(notFound.explorerError(volumeName: "X", url: nil).underlyingDescription == "gone")
        let other = DiskArbitrationFailure(status: Int32(bitPattern: 0xF8DA_0001))
        #expect(other.posixCode == nil)
        #expect(other.explorerError(volumeName: "X", url: nil).kind == .deviceError)
    }

    @Test func notPermittedAndOtherFailures() async {
        let harness = Harness()
        harness.arbitration.fail("unmount:disk4", with: DiskArbitrationFailure(status: Int32(bitPattern: 0xF8DA_0009)))
        let plan = harness.ejector.plan(for: Self.first, in: VolumeList(volumes: [Self.first]))
        do {
            _ = try await harness.ejector.eject(plan)
        } catch {
            #expect(error.reason == .notPermitted)
            #expect(LocalizationOverride.withLanguage("en") { error.message } == "You don’t have permission to eject “KINGSTON”.")
            #expect(error.processLines.isEmpty)
        }
        harness.arbitration.clearFailures()
        harness.arbitration.fail("eject:disk4", with: DiskArbitrationFailure(status: Int32(bitPattern: 0xF8DA_0001)))
        do {
            _ = try await harness.ejector.eject(plan)
        } catch {
            #expect(error.reason == .failed)
            #expect(LocalizationOverride.withLanguage("de") { error.message } == "Das Volume „KINGSTON“ konnte nicht ausgeworfen werden.")
        }
    }

    @Test func aBusyNetworkUnmountNamesTheProcesses() async {
        let harness = Harness()
        harness.unmounter.fail(with: ExplorerError(.fileInUse, itemName: "Photos", posixCode: EBUSY))
        let share = DeviceFixtures.record(.network, name: "Photos", type: "smbfs", local: false)
        do {
            _ = try await harness.ejector.eject(harness.ejector.plan(for: share, in: VolumeList(volumes: [share])))
            Issue.record("the unmount must fail")
        } catch {
            #expect(error.reason == .busy([Self.preview]))
        }
        harness.unmounter.fail(with: ExplorerError(.accessDenied))
        do {
            _ = try await harness.ejector.eject(harness.ejector.plan(for: share, in: VolumeList(volumes: [share])))
        } catch {
            #expect(error.reason == .notPermitted)
        }
    }

    @Test func busyAlertTexts() {
        #expect(LocalizationOverride.withLanguage("en") { [EjectFailure.forceEjectButtonTitle, EjectFailure.tryAgainButtonTitle] }
            == ["Force Eject…", "Try Again"])
        #expect(LocalizationOverride.withLanguage("de") { [EjectFailure.forceEjectButtonTitle, EjectFailure.tryAgainButtonTitle] }
            == ["Auswerfen erzwingen\u{00A0}…", "Erneut versuchen"])
        #expect(LocalizationOverride.withLanguage("en") { EjectFailure.forceEjectWarning } == "Force-ejecting can cause data loss in the open files.")
        #expect(LocalizationOverride.withLanguage("de") { EjectFailure.forceEjectWarning }
            == "Das erzwungene Auswerfen kann zu Datenverlust in geöffneten Dateien führen.")
        #expect(LocalizationOverride.withLanguage("en") { EjectFailure.forceEjectConfirmButtonTitle } == "Force Eject")
    }

    // MARK: Blocking processes

    @Test func lsofOutputIsParsed() {
        let output = "p123\ncPreview\nn/Volumes/X/a.pdf\nn/Volumes/X/b.pdf\np456\ncmds\nn/Volumes/Y/b\np789\ncFinder\nn/Volumes/X\n"
        let result = SystemBlockingProcessFinder.parseLsof(output, root: "/Volumes/X")
        #expect(result[123] == ["/Volumes/X/a.pdf", "/Volumes/X/b.pdf"])
        #expect(result[456] == nil)
        #expect(result[789] == ["/Volumes/X"])
        #expect(SystemBlockingProcessFinder.parseLsof("garbage\n", root: "/Volumes/X").isEmpty)
    }

    @Test func libprocFindsAnOpenFileOfThisProcess() async throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("open.txt", contents: "held open")
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let finder = SystemBlockingProcessFinder(runner: DeviceScriptedRunner(), resolveApplication: { _ in nil })
        let processes = await finder.processes(usingVolumeAt: directory.url)
        let me = try #require(processes.first { $0.pid == getpid() })
        #expect(me.isCurrentProcess)
        #expect(me.openPaths.contains(SystemBlockingProcessFinder.realPath(file.path)), "\(me.openPaths)")
        #expect(!me.name.isEmpty)
    }

    @Test func lsofIsTheFallbackWhenLibprocFindsNothing() async throws {
        let directory = try TemporaryDirectory()
        let runner = DeviceScriptedRunner()
        let root = SystemBlockingProcessFinder.realPath(directory.url.path)
        runner.on("lsof", output: "p77\ncHelper\nn\(root)/x\n")
        let finder = SystemBlockingProcessFinder(runner: runner, resolveApplication: { pid in pid == 77 ? ("Helper App", "com.example.helper") : nil })
        let processes = await finder.processes(usingVolumeAt: directory.url)
        #expect(processes.map(\.name) == ["Helper App"])
        #expect(processes.first?.bundleIdentifier == "com.example.helper")
        #expect(runner.requests(for: "lsof").first?.arguments == ["-Fpcn", "+f", "--", root])
        #expect(root.hasPrefix("/private/"), "the kernel's form of the temporary folder")
        #expect(runner.requests(for: "lsof").first?.executable.path == "/usr/sbin/lsof")
    }

    @Test func usageLineNamesTheApp() {
        #expect(LocalizationOverride.withLanguage("en") { Self.preview.usageLine } == "“Preview” is using it.")
    }
}
